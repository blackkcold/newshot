import Foundation

/// Headless verifier for the pure logic added with the Intelligence slice.
///
/// It is a separate tool target: the app never ships it, it writes only inside a
/// private temporary directory, and it never opens the user's library, the
/// network, a window, or a TCC-protected resource.
@main
struct SnapGlassFlowCLI {
    static func main() async {
        do {
            let options = try FlowCLIOptions(arguments: Array(CommandLine.arguments.dropFirst()))
            let code = await FlowCLIRunner.run(options: options)
            exit(code)
        } catch let error as FlowCLIError {
            let message = "error: \(error)\n\n\(FlowCLIOptions.usage)\n"
            FileHandle.standardError.write(Data(message.utf8))
            exit(2)
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
    }
}

// MARK: - Options

struct FlowCLIOptions {
    /// `a`…`h`, or `all`.
    var group = "all"
    var json = false
    var keepTemp = false
    var tempRoot: URL?

    static let groupIDs = ["a", "b", "c", "d", "e", "g", "h", "i", "j"]

    static let usage = """
        usage: SnapGlassFlowCLI --group <a|b|c|d|e|g|h|i|j|all> [--json] [--keep-temp] [--temp-root <dir>]

          a  transient safe payload, lift card deadlines, capture coordinator
          b  lift collection budget and expiry
          c  table transfer, column template fit and column state machine
          d  local search, derived scope, encrypted derived vault
          e  media timeline time bases and missing audio
          g  key-backed crypto service
          h  capture quick actions, consent switches and direct table board
          i  capture dock, quick annotations, inline table and editor chrome
          j  table structure, realistic screenshot fixture and engine preferences
        """

    init(arguments: [String]) throws {
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--group", "--temp-root":
                guard index + 1 < arguments.count else {
                    throw FlowCLIError.usage("\(argument) needs a value")
                }
                let value = arguments[index + 1]
                if argument == "--group" {
                    let normalized = value.lowercased()
                    guard FlowCLIOptions.groupIDs.contains(normalized) || normalized == "all" else {
                        throw FlowCLIError.usage("unknown group \(value)")
                    }
                    group = normalized
                } else {
                    tempRoot = URL(fileURLWithPath: value, isDirectory: true)
                }
                index += 2
            case "--json":
                json = true
                index += 1
            case "--keep-temp":
                keepTemp = true
                index += 1
            case "--help", "-h":
                throw FlowCLIError.usage(FlowCLIOptions.usage)
            default:
                throw FlowCLIError.usage("unknown argument \(argument)")
            }
        }
    }
}

// MARK: - Receipt

struct FlowCLIReceipt: Codable {
    struct Summary: Codable {
        let groups: Int
        let checks: Int
        let failed: Int
        let passed: Bool
    }

    let tool: String
    let schema: Int
    let requested: String
    let tempRoot: String
    let generatedAt: String
    let groups: [FlowGroupReport]
    let summary: Summary
}

// MARK: - Runner

enum FlowCLIRunner {
    static let toolName = "SnapGlassFlowCLI"

    @MainActor
    static func run(options: FlowCLIOptions) async -> Int32 {
        let tempRoot: URL
        do {
            tempRoot = try FlowTemporaryRoot.make(under: options.tempRoot)
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            return 1
        }

        let ids = options.group == "all" ? FlowCLIOptions.groupIDs : [options.group]
        var reports: [FlowGroupReport] = []
        for id in ids {
            reports.append(await runGroup(id, tempRoot: tempRoot))
        }

        let checks = reports.reduce(0) { $0 + $1.checks.count }
        let failed = reports.reduce(0) { $0 + $1.failedCount }
        let receipt = FlowCLIReceipt(
            tool: toolName,
            schema: 1,
            requested: options.group,
            tempRoot: tempRoot.path,
            generatedAt: ISO8601DateFormatter().string(from: Date()),
            groups: reports,
            summary: FlowCLIReceipt.Summary(
                groups: reports.count,
                checks: checks,
                failed: failed,
                passed: failed == 0 && !reports.isEmpty
            )
        )

        if options.json {
            writeJSON(receipt)
        } else {
            writeText(receipt)
        }

        if !options.keepTemp {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        return receipt.summary.passed ? 0 : 1
    }

    @MainActor
    private static func runGroup(_ id: String, tempRoot: URL) async -> FlowGroupReport {
        let title = groupTitles[id] ?? id
        do {
            switch id {
            case "a": return try await FlowGroupA.run(tempRoot: tempRoot)
            case "b": return try FlowGroupB.run(tempRoot: tempRoot)
            case "c": return try await FlowGroupC.run(tempRoot: tempRoot)
            case "d": return try await FlowGroupD.run(tempRoot: tempRoot)
            case "e": return try FlowGroupE.run(tempRoot: tempRoot)
            case "g": return try FlowGroupG.run(tempRoot: tempRoot)
            case "h": return try await FlowGroupH.run(tempRoot: tempRoot)
            case "i": return try await FlowGroupI.run(tempRoot: tempRoot)
            case "j": return try await FlowGroupJ.run(tempRoot: tempRoot)
            default: throw FlowCLIError.usage("unknown group \(id)")
            }
        } catch {
            return FlowGroupReport(
                group: id,
                title: title,
                passed: false,
                checks: [
                    FlowCheck(
                        name: "group executed without a harness error",
                        passed: false,
                        detail: "\(error)"
                    )
                ]
            )
        }
    }

    private static let groupTitles: [String: String] = [
        "a": "transient payload, lift card deadlines, capture coordinator",
        "b": "lift collection budget and expiry",
        "c": "table transfer and column template",
        "d": "local search, derived scope, derived vault",
        "e": "media timeline time bases",
        "g": "key-backed crypto service",
        "h": "capture quick actions and preferences",
        "i": "capture dock, annotations, inline table and editor chrome",
        "j": "table structure, realistic fixture and engine preferences",
    ]

    private static func writeJSON(_ receipt: FlowCLIReceipt) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            var data = try encoder.encode(receipt)
            data.append(0x0A)
            FileHandle.standardOutput.write(data)
        } catch {
            FileHandle.standardError.write(Data("error: cannot encode receipt: \(error)\n".utf8))
        }
    }

    private static func writeText(_ receipt: FlowCLIReceipt) {
        var lines: [String] = []
        for report in receipt.groups {
            let status = report.passed ? "PASS" : "FAIL"
            lines.append(
                "\(status)  \(report.group)  \(report.checks.count - report.failedCount)/\(report.checks.count)"
                    + "  \(report.title)"
            )
            for check in report.checks where !check.passed {
                lines.append("      ↳ \(check.name): \(check.detail)")
            }
        }
        lines.append(
            "summary: \(receipt.summary.groups) groups, \(receipt.summary.checks) checks,"
                + " \(receipt.summary.failed) failed"
        )
        FileHandle.standardOutput.write(Data((lines.joined(separator: "\n") + "\n").utf8))
    }
}
