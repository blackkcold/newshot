// swiftlint:disable identifier_name
import CoreGraphics
import Foundation
import Testing

@testable import OCRCore

private actor CallLog {
    private var entries: [String] = []

    func add(_ entry: String) {
        entries.append(entry)
    }

    func snapshot() -> [String] {
        entries
    }
}

private struct FakeTableEngine: TableStructureEngine {
    enum Outcome: Sendable {
        case structure(TableStructure)
        case noTable
        case invalid
        case cancelled
    }

    let descriptor: TableStructureEngineDescriptor
    let isAvailable: Bool
    let outcome: Outcome
    let call: String
    let log: CallLog?

    func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> TableStructure {
        await log?.add(call)
        switch outcome {
        case .structure(let structure):
            return structure
        case .noTable:
            throw TableStructureEngineError.noTableFound
        case .invalid:
            throw TableStructureEngineError.invalidStructure("fake")
        case .cancelled:
            throw CancellationError()
        }
    }
}

private struct FakeOfflineProvider: OfflineTableModelProviding {
    let installedModels: [OfflineTableModelDescriptor]
    let engine: FakeTableEngine

    func makeEngine(for modelID: String) throws -> any TableStructureEngine {
        guard installedModels.contains(where: { $0.id == modelID }) else {
            throw TableStructureEngineError.offlineModelUnavailable(modelID)
        }
        return engine
    }
}

struct AutomaticAndOfflineTests {
    private func structure(engine: TableStructureEngineDescriptor) -> TableStructure {
        TableStructure(
            rowCount: 2,
            columnCount: 2,
            cells: [
                TableStructureCell(
                    row: 0, column: 0, rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5),
                    text: "a", confidence: 90
                ),
                TableStructureCell(
                    row: 0, column: 1, rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
                    text: "b", confidence: 90
                ),
                TableStructureCell(
                    row: 1, column: 0, rect: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5),
                    text: "c", confidence: 90
                ),
                TableStructureCell(
                    row: 1, column: 1, rect: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5),
                    text: "d", confidence: 90
                ),
            ],
            engine: engine
        )
    }

    private func invalidStructure() -> TableStructure {
        TableStructure(
            rowCount: 2,
            columnCount: 2,
            cells: [
                TableStructureCell(
                    row: 0, column: 0, rowSpan: 2, rect: CGRect(x: 0, y: 0, width: 0.5, height: 1),
                    text: "a", confidence: 90
                )
            ],
            engine: .macDocument
        )
    }

    private func image() -> CGImage {
        guard
            let context = CGContext(
                data: nil,
                width: 20,
                height: 20,
                bitsPerComponent: 8,
                bytesPerRow: 80,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { fatalError("cannot create test context") }
        guard let image = context.makeImage() else { fatalError("cannot create test image") }
        return image
    }

    @Test func automaticUsesPrimaryEngineWhenAvailableAndValid() async throws {
        let log = CallLog()
        let primary = FakeTableEngine(
            descriptor: .macDocument,
            isAvailable: true,
            outcome: .structure(structure(engine: .macDocument)),
            call: "primary",
            log: log
        )
        let engine = AutomaticTableStructureEngine(
            primary: primary,
            ruled: FakeTableEngine(
                descriptor: .ruledGrid, isAvailable: true,
                outcome: .structure(structure(engine: .ruledGrid)), call: "ruled", log: log
            ),
            borderless: FakeTableEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(structure(engine: .borderlessFallback)), call: "borderless", log: log
            )
        )

        let result = try await engine.recognizeTable(in: image(), options: TableRecognitionOptions())
        #expect(result.engine.id == TableStructureEngineID.macDocument.rawValue)
        #expect(await log.snapshot() == ["primary"])
    }

    @Test func automaticSkipsUnavailablePrimaryAndRecordsFallbackWarning() async throws {
        let log = CallLog()
        let engine = AutomaticTableStructureEngine(
            primary: FakeTableEngine(
                descriptor: .macDocument, isAvailable: false,
                outcome: .structure(structure(engine: .macDocument)), call: "primary", log: log
            ),
            ruled: FakeTableEngine(
                descriptor: .ruledGrid, isAvailable: true,
                outcome: .structure(structure(engine: .ruledGrid)), call: "ruled", log: log
            ),
            borderless: FakeTableEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(structure(engine: .borderlessFallback)), call: "borderless", log: log
            )
        )

        let result = try await engine.recognizeTable(in: image(), options: TableRecognitionOptions())
        #expect(result.engine.id == TableStructureEngineID.ruledGrid.rawValue)
        #expect(result.warnings.contains(.documentAPIUnavailable))
        #expect(await log.snapshot() == ["ruled"])
    }

    @Test func automaticRejectsInvalidPrimaryAndFallsBackToRuled() async throws {
        let log = CallLog()
        let engine = AutomaticTableStructureEngine(
            primary: FakeTableEngine(
                descriptor: .macDocument, isAvailable: true,
                outcome: .structure(invalidStructure()), call: "primary", log: log
            ),
            ruled: FakeTableEngine(
                descriptor: .ruledGrid, isAvailable: true,
                outcome: .structure(structure(engine: .ruledGrid)), call: "ruled", log: log
            ),
            borderless: FakeTableEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(structure(engine: .borderlessFallback)), call: "borderless", log: log
            )
        )

        let result = try await engine.recognizeTable(in: image(), options: TableRecognitionOptions())
        #expect(result.engine.id == TableStructureEngineID.ruledGrid.rawValue)
        #expect(result.warnings.contains(.documentAPIFallback))
        #expect(await log.snapshot() == ["primary", "ruled"])
    }

    @Test func automaticFallsToBorderlessWhenDocumentAndRuledFail() async throws {
        let log = CallLog()
        let engine = AutomaticTableStructureEngine(
            primary: FakeTableEngine(
                descriptor: .macDocument, isAvailable: true,
                outcome: .noTable, call: "primary", log: log
            ),
            ruled: FakeTableEngine(
                descriptor: .ruledGrid, isAvailable: true,
                outcome: .noTable, call: "ruled", log: log
            ),
            borderless: FakeTableEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(structure(engine: .borderlessFallback)),
                call: "borderless", log: log
            )
        )

        let result = try await engine.recognizeTable(in: image(), options: TableRecognitionOptions())
        #expect(result.engine.id == TableStructureEngineID.borderlessFallback.rawValue)
        #expect(result.warnings.contains(.documentAPIFallback))
        #expect(result.warnings.contains(.borderlessFallback))
        #expect(await log.snapshot() == ["primary", "ruled", "borderless"])
    }

    @Test func automaticPropagatesCancellationWithoutTryingFallbacks() async {
        let log = CallLog()
        let engine = AutomaticTableStructureEngine(
            primary: FakeTableEngine(
                descriptor: .macDocument, isAvailable: true,
                outcome: .cancelled, call: "primary", log: log
            ),
            ruled: FakeTableEngine(
                descriptor: .ruledGrid, isAvailable: true,
                outcome: .structure(structure(engine: .ruledGrid)), call: "ruled", log: log
            ),
            borderless: FakeTableEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(structure(engine: .borderlessFallback)), call: "borderless", log: log
            )
        )

        await #expect(throws: CancellationError.self) {
            _ = try await engine.recognizeTable(in: image(), options: TableRecognitionOptions())
        }
        #expect(await log.snapshot() == ["primary"])
    }

    @Test func automaticUsesRuledGridDirectlyOnWiredTableToPreserveLineBreaks() async throws {
        let log = CallLog()
        let engine = AutomaticTableStructureEngine(
            primary: FakeTableEngine(
                descriptor: .macDocument, isAvailable: true,
                outcome: .structure(structure(engine: .macDocument)), call: "primary", log: log
            ),
            ruled: FakeTableEngine(
                descriptor: .ruledGrid, isAvailable: true,
                outcome: .structure(structure(engine: .ruledGrid)), call: "ruled", log: log
            ),
            borderless: FakeTableEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(structure(engine: .borderlessFallback)),
                call: "borderless", log: log
            )
        )
        let result = try await engine.recognizeTable(
            in: ruledImage(),
            options: TableRecognitionOptions()
        )
        #expect(result.engine.id == TableStructureEngineID.ruledGrid.rawValue)
        #expect(await log.snapshot() == ["ruled"])
    }

    private func ruledImage() -> CGImage {
        let width = 300
        let height = 180
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        func paint(_ x: Int, _ y: Int) {
            let offset = (y * width + x) * 4
            pixels[offset] = 0
            pixels[offset + 1] = 0
            pixels[offset + 2] = 0
        }
        for x in [10, 100, 200, 290] {
            for y in 0..<height { paint(x, y) }
        }
        for y in [0, 60, 120] {
            for x in 10...290 { paint(x, y) }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
            let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        else { fatalError("cannot create ruled test image") }
        return image
    }

    @Test func automaticThrowsNoTableWhenEveryEngineFails() async {
        let engine = AutomaticTableStructureEngine(
            primary: FakeTableEngine(
                descriptor: .macDocument, isAvailable: true, outcome: .noTable, call: "primary", log: nil
            ),
            ruled: FakeTableEngine(
                descriptor: .ruledGrid, isAvailable: true, outcome: .noTable, call: "ruled", log: nil
            ),
            borderless: FakeTableEngine(
                descriptor: .borderlessFallback, isAvailable: true, outcome: .noTable,
                call: "borderless", log: nil
            )
        )
        await #expect(throws: TableStructureEngineError.self) {
            _ = try await engine.recognizeTable(in: image(), options: TableRecognitionOptions())
        }
    }

    @Test func emptyOfflineProviderListsNothingAndRejectsEngineLookup() {
        let provider = EmptyOfflineTableModelProvider()
        #expect(provider.installedModels.isEmpty)
        #expect(throws: TableStructureEngineError.self) {
            _ = try provider.makeEngine(for: "slanet-plus")
        }
    }

    @Test func catalogListsOnlyAvailableEnginesAndResolvesOfflinePack() async throws {
        let descriptor = OfflineTableModelDescriptor(
            id: "slanet-plus",
            version: "1.0",
            displayName: "SLANet Plus",
            license: "Apache-2.0",
            source: "https://example.invalid/model",
            sha256: "abc",
            byteSize: 7_782_138,
            minimumOSMajor: 13
        )
        let offlineEngine = FakeTableEngine(
            descriptor: TableStructureEngineDescriptor(
                id: "offline:slanet-plus", displayName: "SLANet Plus", version: "1.0"
            ),
            isAvailable: true,
            outcome: .noTable,
            call: "offline",
            log: nil
        )
        let provider = FakeOfflineProvider(installedModels: [descriptor], engine: offlineEngine)
        let doc = FakeTableEngine(
            descriptor: .macDocument, isAvailable: true, outcome: .noTable, call: "doc", log: nil
        )
        let ruled = FakeTableEngine(
            descriptor: .ruledGrid, isAvailable: true, outcome: .noTable, call: "ruled", log: nil
        )
        let borderless = FakeTableEngine(
            descriptor: .borderlessFallback, isAvailable: true,
            outcome: .structure(structure(engine: .borderlessFallback)), call: "borderless", log: nil
        )
        let catalog = TableEngineCatalog(
            offlineModels: provider,
            documentEngine: doc,
            ruledGridEngine: ruled,
            borderlessEngine: borderless
        )

        let rawValues = catalog.choices().map(\.rawValue)
        #expect(rawValues == ["automatic", "macDocument", "ruledGrid", "offline:slanet-plus"])
        let offline = try #require(catalog.choices().first { $0.rawValue == "offline:slanet-plus" })
        #expect(offline.displayName == "SLANet Plus")

        #expect(catalog.makeEngine(for: "offline:slanet-plus").descriptor.id == "offline:slanet-plus")
        #expect(catalog.makeEngine(for: "ruledGrid").descriptor.id == TableStructureEngineID.ruledGrid.rawValue)

        let resolved = try await catalog.makeEngine(for: "ruledGrid").recognizeTable(
            in: image(),
            options: TableRecognitionOptions()
        )
        #expect(resolved.engine.id == TableStructureEngineID.borderlessFallback.rawValue)
        #expect(!resolved.warnings.contains(.documentAPIUnavailable))
    }

    @Test func catalogFallsBackToAutomaticForUnknownPreference() {
        let catalog = TableEngineCatalog(
            offlineModels: EmptyOfflineTableModelProvider(),
            documentEngine: nil,
            ruledGridEngine: FakeTableEngine(
                descriptor: .ruledGrid, isAvailable: true, outcome: .noTable, call: "ruled", log: nil
            ),
            borderlessEngine: FakeTableEngine(
                descriptor: .borderlessFallback, isAvailable: true, outcome: .noTable,
                call: "borderless", log: nil
            )
        )
        #expect(catalog.choices().map(\.rawValue) == ["automatic", "ruledGrid"])
        #expect(catalog.makeEngine(for: "unknown").descriptor.id == TableStructureEngineID.automatic.rawValue)
        #expect(catalog.makeEngine(for: "ruledGrid").descriptor.id == TableStructureEngineID.ruledGrid.rawValue)
    }
}
// swiftlint:enable identifier_name
