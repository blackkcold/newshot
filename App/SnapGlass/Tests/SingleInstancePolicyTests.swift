import Testing

@testable import WindowLifecycleStateTests

@Suite("Single instance policy")
struct SingleInstancePolicyTests {
    private typealias Instance = SingleInstancePolicy.RunningInstance
    private let bundleID = "com.snapglass.app"

    @Test("Only the current process is allowed to start")
    func currentProcessOnlyAllows() {
        let decision = SingleInstancePolicy.decide(
            currentPID: 100,
            bundleIdentifier: bundleID,
            runningInstances: [Instance(pid: 100, bundleIdentifier: bundleID)],
            isAgent: false
        )

        #expect(decision == .allow)
    }

    @Test("Another process with the same bundle ID activates the existing instance")
    func sameBundleOtherPIDActivatesExisting() {
        let decision = SingleInstancePolicy.decide(
            currentPID: 100,
            bundleIdentifier: bundleID,
            runningInstances: [
                Instance(pid: 100, bundleIdentifier: bundleID),
                Instance(pid: 250, bundleIdentifier: bundleID),
            ],
            isAgent: false
        )

        #expect(decision == .activateExisting(pid: 250))
    }

    @Test("Multiple same-bundle instances deterministically choose the smallest PID")
    func multipleInstancesChooseSmallestPID() {
        let decision = SingleInstancePolicy.decide(
            currentPID: 50,
            bundleIdentifier: bundleID,
            runningInstances: [
                Instance(pid: 300, bundleIdentifier: bundleID),
                Instance(pid: 150, bundleIdentifier: bundleID),
                Instance(pid: 220, bundleIdentifier: bundleID),
                Instance(pid: 50, bundleIdentifier: bundleID),
                Instance(pid: 175, bundleIdentifier: bundleID),
            ],
            isAgent: false
        )

        #expect(decision == .activateExisting(pid: 150))
    }

    @Test("Instances with a different bundle ID are ignored")
    func differentBundleIdentifierIsIgnored() {
        let decision = SingleInstancePolicy.decide(
            currentPID: 100,
            bundleIdentifier: bundleID,
            runningInstances: [
                Instance(pid: 100, bundleIdentifier: bundleID),
                Instance(pid: 200, bundleIdentifier: "com.snapglass.app.testlab"),
                Instance(pid: 300, bundleIdentifier: "com.example.other"),
            ],
            isAgent: false
        )

        #expect(decision == .allow)
    }

    @Test("Agent mode always allows startup")
    func agentModeAlwaysAllows() {
        let decision = SingleInstancePolicy.decide(
            currentPID: 100,
            bundleIdentifier: bundleID,
            runningInstances: [
                Instance(pid: 200, bundleIdentifier: bundleID)
            ],
            isAgent: true
        )

        #expect(decision == .allow)
    }

    @Test("Current and non-positive PIDs are filtered out")
    func currentAndNonPositivePIDsAreFiltered() {
        let onlyIgnored = SingleInstancePolicy.decide(
            currentPID: 100,
            bundleIdentifier: bundleID,
            runningInstances: [
                Instance(pid: 100, bundleIdentifier: bundleID),
                Instance(pid: 0, bundleIdentifier: bundleID),
                Instance(pid: -5, bundleIdentifier: bundleID),
            ],
            isAgent: false
        )
        #expect(onlyIgnored == .allow)

        let withValidOther = SingleInstancePolicy.decide(
            currentPID: 100,
            bundleIdentifier: bundleID,
            runningInstances: [
                Instance(pid: 100, bundleIdentifier: bundleID),
                Instance(pid: 0, bundleIdentifier: bundleID),
                Instance(pid: -5, bundleIdentifier: bundleID),
                Instance(pid: 400, bundleIdentifier: bundleID),
            ],
            isAgent: false
        )
        #expect(withValidOther == .activateExisting(pid: 400))
    }
}
