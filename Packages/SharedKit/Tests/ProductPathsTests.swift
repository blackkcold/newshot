import Testing

@testable import SharedKit

/// 锁定产品名相关字面量，避免「顺手改名」悄悄搬走用户数据。
struct ProductPathsTests {
    @Test func pathAndFileNameLiteralsStayByteIdentical() {
        #expect(ProductPaths.recordingsDirectoryName == "SnapGlass")
        #expect(ProductPaths.applicationSupportDirectoryName == "SnapGlass")
        #expect(ProductPaths.applicationCacheDirectoryName == "SnapGlass")
        #expect(ProductPaths.sessionsDirectoryName == ".SnapGlassSessions")
        #expect(ProductPaths.picturesDirectoryName == "SnapGlass")
        #expect(ProductPaths.screenshotFilePrefix == "SnapGlass_")
        #expect(ProductPaths.recordingFilePrefix == "SnapGlass_")
        #expect(ProductPaths.recordingTemporaryFilePrefix == ".SnapGlass-")
        #expect(ProductPaths.libraryDidChangeNotification == "SnapGlass.recordingLibraryDidChange")
    }

    @Test func screenshotPrefixKeepsItsSeparator() {
        #expect(ProductPaths.screenshotFilePrefix.hasSuffix("_"))
    }
}
