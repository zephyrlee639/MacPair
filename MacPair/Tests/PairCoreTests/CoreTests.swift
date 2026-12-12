import XCTest
@testable import PairCore

final class CoreTests: XCTestCase {
    let root = URL(fileURLWithPath: "/tmp/Alice's Work/MacPair")
    func testGenericDeviceFamiliesAccepted() throws {
        for name in ["Intel iMac", "M1 Air", "M2 Pro", "M3", "M4", "M5", "Mac Studio"] {
            XCTAssertNil(Device(name: name, host: "work.local", user: "alice").validationError)
        }
    }
    func testAddressValidation() {
        for host in ["studio.local", "192.168.0.20", "2001:db8::1", "fe80::abcd%en5"] { XCTAssertNil(Device(name: "A", host: host, user: "alice").validationError) }
        for host in ["", "-oProxyCommand=touch", "host\nIdentityFile /tmp/key", "$(id)", "host;id", "host/name", "name with space", "[::1]"] { XCTAssertNotNil(Device(name: "A", host: host, user: "alice").validationError) }
    }
    func testUserValidation() {
        for user in ["alice", "build_bot", "alice.lee", "user-01"] { XCTAssertNil(Device(name: "A", host: "x.local", user: user).validationError) }
        for user in ["", "-alice", "a b", "a\nProxyCommand id", "a;id"] { XCTAssertNotNil(Device(name: "A", host: "x.local", user: user).validationError) }
    }
    func testBounds() {
        XCTAssertNotNil(Device(name: "", host: "a", user: "b").validationError)
        for port in [0, -1, 65536] { XCTAssertNotNil(Device(name: "A", host: "a", user: "b", port: port).validationError) }
        for jobs in [0, -1, 65] { XCTAssertNotNil(Device(name: "A", host: "a", user: "b", jobs: jobs).validationError) }
    }
    func testNDevices() throws {
        let devices = (0..<200).map { Device(name: "Mac \($0)", host: "mac\($0).local", user: "builder") }
        try FleetConfig(devices: devices).validate()
        XCTAssertEqual(try FleetConfig(devices: devices).sshConfig(root: root).components(separatedBy: "\nHost ").count - 1, 200)
    }
    func testMultihopOrder() throws {
        let a = Device(name: "A", host: "a", user: "user")
        let b = Device(name: "B", host: "b", user: "user", jumpID: a.id)
        let c = Device(name: "C", host: "c", user: "user", jumpID: b.id)
        let config = FleetConfig(devices: [c, b, a])
        try config.validate()
        XCTAssertEqual(config.chain(for: c).map(\.id), [a.id, b.id])
        let text = try config.sshConfig(root: root)
        XCTAssertTrue(text.contains("-W '[%h]:%p' \(b.alias)"))
        XCTAssertTrue(text.contains("-W '[%h]:%p' \(a.alias)"))
        XCTAssertTrue(text.contains("-F '/tmp/Alice'\\''s Work/MacPair/ssh_config'"))
    }
    func testCycleRejected() {
        var a = Device(name: "A", host: "a", user: "user")
        let b = Device(name: "B", host: "b", user: "user", jumpID: a.id)
        a.jumpID = b.id
        XCTAssertThrowsError(try FleetConfig(devices: [a, b]).validate())
        a.jumpID = a.id
        XCTAssertThrowsError(try FleetConfig(devices: [a]).validate())
    }
    func testMissingAndDisabledParentRejected() {
        let orphan = Device(name: "A", host: "a", user: "u", jumpID: UUID())
        XCTAssertThrowsError(try FleetConfig(devices: [orphan]).validate())
        let a = Device(name: "A", host: "a", user: "user", enabled: false)
        let b = Device(name: "B", host: "b", user: "user", jumpID: a.id)
        XCTAssertThrowsError(try FleetConfig(devices: [a, b]).validate())
    }
    func testDuplicateIDRejected() {
        let a = Device(name: "A", host: "a", user: "u")
        XCTAssertThrowsError(try FleetConfig(devices: [a, a]).validate())
    }
    func testUnknownVersionRejected() {
        var config = FleetConfig(); config.version = 99
        XCTAssertThrowsError(try config.validate())
    }
    func testConfigRoundtripNoSecrets() throws {
        let config = FleetConfig(devices: [Device(name: "Studio", host: "studio.local", user: "builder")])
        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(FleetConfig.self, from: data), config)
        let text = String(decoding: data, as: UTF8.self)
        for field in ["password", "PRIVATE KEY", "IdentityFile", "known_hosts"] { XCTAssertFalse(text.contains(field)) }
    }
    func testSSHStrictTrustAndNoAgentForwarding() throws {
        let text = try FleetConfig(devices: [Device(name: "Studio", host: "studio.local", user: "builder")]).sshConfig(root: root)
        XCTAssertTrue(text.contains("StrictHostKeyChecking yes"))
        XCTAssertTrue(text.contains("ForwardAgent no"))
        XCTAssertTrue(text.contains("UserKnownHostsFile \"/tmp/Alice's Work/MacPair/known_hosts\""))
        XCTAssertFalse(text.contains("StrictHostKeyChecking no"))
    }
    func testShellQuoteRoundtrip() async {
        let value = "a'b \"c\"; $(id) `whoami`\nnext"
        let result = await ProcessRunner.run("/bin/sh", ["-c", "printf '%s' \(shellQuote(value))"])
        XCTAssertEqual(result.status, 0); XCTAssertEqual(result.output, value)
    }
    func testRunnerCapturesBothPipes() async {
        let result = await ProcessRunner.run("/bin/sh", ["-c", "printf output; printf error >&2; exit 7"])
        XCTAssertEqual(result.status, 7); XCTAssertEqual(result.output, "output"); XCTAssertEqual(result.error, "error")
    }
    func testRunnerTimeout() async {
        let start = Date()
        let result = await ProcessRunner.run("/bin/sleep", ["5"], timeout: 0.15)
        XCTAssertEqual(result.status, 124); XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }
    func testRunnerCancellation() async {
        let task = Task { await ProcessRunner.run("/bin/sleep", ["10"]) }
        try? await Task.sleep(nanoseconds: 80_000_000)
        task.cancel()
        let result = await task.value
        XCTAssertEqual(result.status, 130)
    }
    func testMissingExecutableDoesNotDeadlock() async {
        let result = await ProcessRunner.run("/nonexistent/macpair", [])
        XCTAssertEqual(result.status, 127)
    }
    func testLargeOutputDoesNotDeadlock() async {
        let result = await ProcessRunner.run("/bin/sh", ["-c", "head -c 200000 /dev/zero | tr '\\0' x"], timeout: 5)
        XCTAssertEqual(result.status, 0); XCTAssertEqual(result.output.count, 200000)
    }
}
