import LimitsCore
import Testing

/// Keeps the test target alive until the real LimitsCore suites land.
@Suite("Placeholder")
struct PlaceholderTests {
    @Test("LimitsCore links and reports a version")
    func versionIsSet() {
        #expect(!LimitsInfo.version.isEmpty)
    }
}
